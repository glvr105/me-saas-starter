import React, { useEffect, useState } from 'react';
import supabase from '../supabaseClient.js';
console.log(supabase) // Assurez-vous que le chemin est correct
 

export default function Profile() {
  const [user, setUser] = useState(null);

  useEffect(() => {
    const fetchUser = async () => {
      const { data, error } = await supabase.auth.getUser();
      if (error) {
        console.error("Erreur de récupération de l'utilisateur :", error.message);
      } else {
        setUser(data.user);
      }
    };
    fetchUser();
  }, []);

  return (
    <div style={{ padding: '30px' }}>
      <h2>Profil utilisateur</h2>
      {user ? (
        <div>
          <p><strong>Email :</strong> {user.email}</p>
          <p><strong>ID :</strong> {user.id}</p>
        </div>
      ) : (
        <p>Aucun utilisateur connecté.</p>
      )}
    </div>
  );
}
